# Minimal CPU driver derived from REUSE/inference.py + REUSE/inference_chunk.py
# (repo / NVIDIA-NemotronLabs-RE-USE). Changes vs repo code, all documented:
#   1. device: CPU instead of the repo's hard CUDA guard (main() raise removed).
#   2. I/O: soundfile instead of torchaudio (torchaudio 2.11 needs torchcodec,
#      which requires libnvrtc/CUDA on this box).
#   3. output path via os.path.join (repo string-concats without a separator).
# Everything else (STFT, compression, artifact removal, chunking math) is verbatim.
import os
import argparse
import time
import math
import torch
import torch.nn as nn
import librosa
import soundfile as sf
import numpy as np
from models.stfts import mag_phase_stft, mag_phase_istft
from models.generator_SEMamba_time_d4 import SEMamba
from utils.util import load_config, pad_or_trim_to_match

RELU = nn.ReLU()


def get_filepaths(directory, file_type=None):
    file_paths = []
    for root, directories, files in os.walk(directory):
        for filename in files:
            filepath = os.path.join(root, filename)
            if file_type is not None:
                if filepath.split('.')[-1] == file_type:
                    file_paths.append(filepath)
            else:
                file_paths.append(filepath)
    return file_paths


def make_even(value):
    value = int(round(value))
    return value if value % 2 == 0 else value + 1


def load_wav(fname):
    data, sr = sf.read(fname, dtype='float32', always_2d=True)  # [T, C]
    return torch.from_numpy(data.T.copy()), sr  # [C, T]


def inference(args, device):
    cfg = load_config(args.config)
    n_fft, hop_size, win_size = cfg['stft_cfg']['n_fft'], cfg['stft_cfg']['hop_size'], cfg['stft_cfg']['win_size']
    compress_factor = cfg['model_cfg']['compress_factor']
    sampling_rate = cfg['stft_cfg']['sampling_rate']

    SE_model = SEMamba.from_pretrained("nvidia/NVIDIA-NemotronLabs-RE-USE", cfg=cfg).to(device)
    SE_model.eval()

    os.makedirs(args.output_folder, exist_ok=True)
    with torch.no_grad():
        for fname in get_filepaths(args.input_folder):
            print("processing", fname)
            try:
                noisy_wav, noisy_sr = load_wav(fname)
            except Exception as e:
                print(f"Warning: cannot read {fname}, skipping. ({e})")
                continue

            if args.BWE is not None:
                opts = {"res_type": "kaiser_best"}
                noisy_wav = librosa.resample(noisy_wav.cpu().numpy(), orig_sr=noisy_sr, target_sr=int(args.BWE), **opts)
                noisy_wav = torch.FloatTensor(noisy_wav)
                noisy_sr = int(args.BWE)

            noisy_wav = torch.FloatTensor(noisy_wav).to(device)
            n_fft_scaled = make_even(n_fft * noisy_sr // sampling_rate)
            hop_size_scaled = make_even(hop_size * noisy_sr // sampling_rate)
            win_size_scaled = make_even(win_size * noisy_sr // sampling_rate)

            if args.chunk_size_in_seconds is None:
                # ---- whole-file path (inference.py) ----
                noisy_mag, noisy_pha, noisy_com = mag_phase_stft(
                    noisy_wav, n_fft=n_fft_scaled, hop_size=hop_size_scaled,
                    win_size=win_size_scaled, compress_factor=compress_factor,
                    center=True, addeps=False)
                amp_g, pha_g, _ = SE_model(noisy_mag, noisy_pha)
                mag = torch.expm1(RELU(amp_g))
                zero_portion = torch.sum(mag == 0, 1) / mag.shape[1]
                amp_g[:, :, (zero_portion > 0.5)[0]] = 0
                audio_g = mag_phase_istft(amp_g, pha_g, n_fft_scaled, hop_size_scaled, win_size_scaled, compress_factor)
                audio_g = pad_or_trim_to_match(noisy_wav.detach(), audio_g, pad_value=1e-8)
                assert audio_g.shape == noisy_wav.shape, audio_g.shape
                out_wav = audio_g
            else:
                # ---- chunked path (inference_chunk.py), verbatim math ----
                chunk_size = int(args.chunk_size_in_seconds * noisy_sr)
                hop_length = int(args.hop_length_portion * chunk_size)
                window = torch.clamp(torch.hann_window(chunk_size).to(device), min=1e-7)
                audio_enhanced = torch.zeros_like(noisy_wav).to(device)
                window_sum = torch.zeros_like(noisy_wav).to(device)
                num_chunks = max(1, math.ceil((noisy_wav.shape[1] - chunk_size) / hop_length) + 1)
                for c in range(noisy_wav.shape[0]):
                    noisy_wav_c = noisy_wav[c:c + 1, :]
                    for i in range(num_chunks):
                        if i < num_chunks - 1:
                            noisy_wav_chunk = noisy_wav_c[:, i * hop_length: i * hop_length + chunk_size]
                        else:
                            noisy_wav_chunk = noisy_wav_c[:, -chunk_size:]
                        noisy_mag, noisy_pha, noisy_com = mag_phase_stft(
                            noisy_wav_chunk, n_fft=n_fft_scaled, hop_size=hop_size_scaled,
                            win_size=win_size_scaled, compress_factor=compress_factor,
                            center=True, addeps=False)
                        amp_g, pha_g, _ = SE_model(noisy_mag, noisy_pha)
                        mag = torch.expm1(RELU(amp_g))
                        zero_portion = torch.sum(mag == 0, 1) / mag.shape[1]
                        amp_g[:, :, (zero_portion > 0.5)[0]] = 0
                        audio_g = mag_phase_istft(amp_g, pha_g, n_fft_scaled, hop_size_scaled, win_size_scaled, compress_factor)
                        audio_g = pad_or_trim_to_match(noisy_wav_chunk.detach(), audio_g, pad_value=1e-8)
                        if i < num_chunks - 1:
                            audio_enhanced[c:c + 1, i * hop_length:i * hop_length + chunk_size] += audio_g * window[0:audio_g.shape[1]]
                            window_sum[c:c + 1, i * hop_length:i * hop_length + chunk_size] += window[0:audio_g.shape[1]]
                        else:
                            audio_enhanced[c:c + 1, -chunk_size:] += audio_g * window[0:audio_g.shape[1]]
                            window_sum[c:c + 1, -chunk_size:] += window[0:audio_g.shape[1]]
                audio_enhanced = audio_enhanced / window_sum
                assert audio_enhanced.shape == noisy_wav.shape, audio_enhanced.shape
                out_wav = audio_enhanced

            out_file = os.path.join(args.output_folder,
                                    os.path.basename(fname).rsplit('.', 1)[0] + '.flac')
            sf.write(out_file, out_wav.cpu().numpy().T, noisy_sr)  # [T, C]
            print("wrote", out_file)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--input_folder')
    parser.add_argument('--output_folder')
    parser.add_argument('--config')
    parser.add_argument('--BWE', default=None)
    parser.add_argument('--chunk_size_in_seconds', type=float, default=None)
    parser.add_argument('--hop_length_portion', type=float, default=0.5)
    args = parser.parse_args()

    device = torch.device('cpu')  # was: CUDA-or-raise in the repo
    t0 = time.time()
    inference(args, device)
    print(f"ELAPSED_S {time.time() - t0:.2f}")


if __name__ == '__main__':
    main()
